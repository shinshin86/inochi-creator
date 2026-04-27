/*
    Copyright © 2020-2023, Inochi2D Project
    Distributed under the 2-Clause BSD License, see LICENSE file.
*/
module creator.ext.safe_rig;

import creator;
import creator.actions : GroupAction, ParameterAddAction, ParameterBindingAddAction, ParameterBindingValueChangeAction;
import creator.core.actionstack : incActionPush;
import creator.ext.param : ExParameter, ExParameterGroup;
import inmath : radians, vec2u;
import inochi2d : Node, Parameter, ValueParameterBinding;
import std.format : format;

enum SafeRigScalarKeypoint : uint {
    negative = 0,
    center = 1,
    positive = 2,
}

enum SafeRigValueInput : uint {
    raw = 0,
    degrees = 1,
}

struct SafeRigTransformBindingSpec {
    Node node;
    string paramName;
    float value;
    SafeRigScalarKeypoint keypoint = SafeRigScalarKeypoint.positive;
    SafeRigValueInput valueInput = SafeRigValueInput.raw;
}

struct SafeRigAddParameterResult {
    Parameter parameter;
    GroupAction action;
    bool parameterCreated;
    uint bindingsCreated;
    uint bindingsReused;
    uint valuesChanged;
    string[] errors;

    @property
    bool ok() const {
        return errors.length == 0;
    }
}

vec2u incSafeRigScalarCursor(SafeRigScalarKeypoint keypoint) {
    return vec2u(cast(uint)keypoint, 0);
}

private Parameter incSafeRigFindParameterByName(Parameter[] parameters, string name) {
    foreach (parameter; parameters) {
        if (parameter.name == name) return parameter;

        if (auto group = cast(ExParameterGroup)parameter) {
            foreach (child; group.children) {
                if (child.name == name) return child;
            }
        }
    }

    return null;
}

private void incSafeRigValidateScalarParameter(Parameter param, ref string[] errors) {
    if (param is null) {
        errors ~= "safe rig parameter is null";
        return;
    }

    if (param.isVec2) {
        errors ~= "safe rig parameter '%s' must be a 1D parameter".format(param.name);
    }

    if (param.axisPointCount(0) != 3 || param.axisPointCount(1) != 1) {
        errors ~= "safe rig parameter '%s' must use a 1D -1..1 scalar layout".format(param.name);
        return;
    }

    if (param.axisPoints[0][0] != 0 || param.axisPoints[0][1] != 0.5f || param.axisPoints[0][2] != 1) {
        errors ~= "safe rig parameter '%s' must use keypoints at 0, 0.5, and 1".format(param.name);
    }
}

private void incSafeRigValidateBindingSpec(size_t index, SafeRigTransformBindingSpec spec, ref string[] errors) {
    if (spec.node is null) {
        errors ~= "safe rig binding #%s node is null".format(index);
        return;
    }

    if (spec.paramName.length == 0) {
        errors ~= "safe rig binding #%s target name is empty".format(index);
        return;
    }

    if (spec.paramName == "deform") {
        errors ~= "safe rig binding #%s targets deform, but this helper only supports value transform bindings".format(index);
        return;
    }

    if (!spec.node.hasParam(spec.paramName)) {
        errors ~= "safe rig binding #%s target '%s' is not supported by node".format(index, spec.paramName);
    }
}

private float incSafeRigNormalizeValue(float value, SafeRigValueInput valueInput) {
    final switch (valueInput) {
        case SafeRigValueInput.raw:
            return value;
        case SafeRigValueInput.degrees:
            return radians(value);
    }
}

SafeRigAddParameterResult incSafeRigAddOneDimScalarTransformParameter(string name, SafeRigTransformBindingSpec[] bindings) {
    SafeRigAddParameterResult result;

    auto puppet = incActivePuppet();
    if (puppet is null) {
        result.errors ~= "safe rig requires an active puppet";
        return result;
    }

    if (name.length == 0) {
        result.errors ~= "safe rig parameter name is empty";
    }

    if (bindings.length == 0) {
        result.errors ~= "safe rig requires at least one binding";
    }

    foreach (i, spec; bindings) {
        incSafeRigValidateBindingSpec(i, spec, result.errors);
    }

    auto param = name.length == 0 ? null : incSafeRigFindParameterByName(puppet.parameters, name);
    bool shouldCreateParameter = param is null && name.length != 0;
    if (shouldCreateParameter) {
        param = new ExParameter(name, false);
        param.min.x = -1;
        param.max.x = 1;
        param.insertAxisPoint(0, 0.5);
    }

    result.parameter = param;
    if (param !is null) {
        incSafeRigValidateScalarParameter(param, result.errors);
    }

    foreach (i, spec; bindings) {
        auto cursor = incSafeRigScalarCursor(spec.keypoint);
        if (param !is null && (cursor.x >= param.axisPointCount(0) || cursor.y >= param.axisPointCount(1))) {
            result.errors ~= "safe rig binding #%s keypoint is outside parameter '%s'".format(i, param.name);
        }

        if (param !is null && spec.node !is null && spec.paramName.length > 0) {
            auto binding = param.getBinding(spec.node, spec.paramName);
            if (binding !is null && cast(ValueParameterBinding)binding is null) {
                result.errors ~= "safe rig binding #%s target '%s' already exists but is not a value binding".format(i, spec.paramName);
            }
        }
    }

    if (result.errors.length != 0) {
        return result;
    }

    auto groupAction = new GroupAction();
    result.action = groupAction;

    if (shouldCreateParameter) {
        result.parameterCreated = true;
        puppet.parameters ~= param;
        groupAction.addAction(new ParameterAddAction(param, &puppet.parameters));
    }

    foreach (spec; bindings) {
        auto binding = cast(ValueParameterBinding)param.getBinding(spec.node, spec.paramName);
        if (binding is null) {
            binding = cast(ValueParameterBinding)param.createBinding(spec.node, spec.paramName);
            param.addBinding(binding);
            groupAction.addAction(new ParameterBindingAddAction(param, binding));
            result.bindingsCreated++;
        } else {
            result.bindingsReused++;
        }

        auto cursor = incSafeRigScalarCursor(spec.keypoint);
        auto valueAction = new ParameterBindingValueChangeAction!(float)(
            binding.getName(),
            binding,
            cursor.x,
            cursor.y
        );
        binding.setValue(cursor, incSafeRigNormalizeValue(spec.value, spec.valueInput));
        valueAction.updateNewState();
        groupAction.addAction(valueAction);
        result.valuesChanged++;
    }

    incActionPush(groupAction);
    return result;
}
